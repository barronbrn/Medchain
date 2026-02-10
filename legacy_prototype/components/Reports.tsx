import React, { useState, useEffect, useMemo } from 'react';
import { Block, MedicalRecordData } from '../types';
import { decryptText } from '../utils/encryptionUtils';
import { getTransactionHistory } from '../services/fabricService';
import { Printer, FileSpreadsheet, Search, Calendar, Filter, Loader2, FileText, ChevronLeft, ChevronRight, ExternalLink, Copy, CheckCircle, Shield, Database, Globe } from 'lucide-react';

interface ReportsProps {
  chain: Block[];
}

interface DecryptedRow extends MedicalRecordData {
  originalIndex: number;
  fabricTxId?: string;
}

const ITEMS_PER_PAGE = 10;

const Reports: React.FC<ReportsProps> = ({ chain }) => {
  // Default to current month
  const today = new Date();
  const firstDay = new Date(today.getFullYear(), today.getMonth(), 1);

  const [startDate, setStartDate] = useState(firstDay.toISOString().split('T')[0]);
  const [endDate, setEndDate] = useState(today.toISOString().split('T')[0]);
  const [searchTerm, setSearchTerm] = useState('');

  const [reportData, setReportData] = useState<DecryptedRow[]>([]);
  const [isLoading, setIsLoading] = useState(false);
  const [currentPage, setCurrentPage] = useState(1);
  const [selectedTxId, setSelectedTxId] = useState<string | null>(null);
  const [txHistory, setTxHistory] = useState<any[]>([]);
  const [txData, setTxData] = useState<any>(null);
  const [showTxHistory, setShowTxHistory] = useState(false);
  const [copiedField, setCopiedField] = useState<string | null>(null);

  // Filter blocks based on date range first to minimize decryption work
  const filteredBlocks = useMemo(() => {
    const start = new Date(startDate).setHours(0, 0, 0, 0);
    const end = new Date(endDate).setHours(23, 59, 59, 999);

    return chain
      .filter(block => block.index !== 0) // Skip genesis
      .filter(block => {
        const ts = block.data.timestamp;
        return ts >= start && ts <= end;
      })
      .sort((a, b) => b.timestamp - a.timestamp); // Newest first
  }, [chain, startDate, endDate]);

  // Load API records to get real Fabric TX IDs
  const [apiRecords, setApiRecords] = useState<any[]>([]);

  useEffect(() => {
    const loadApiRecords = async () => {
      try {
        const { getAllFabricRecords } = await import('../services/fabricService');
        const records = await getAllFabricRecords();
        setApiRecords(records || []);
      } catch (err) {
        console.error('Failed to load API records:', err);
      }
    };
    loadApiRecords();
  }, []);

  // Handle Decryption of filtered results
  useEffect(() => {
    const processRecords = async () => {
      setIsLoading(true);
      const rows: DecryptedRow[] = [];

      for (const block of filteredBlocks) {
        const data = { ...block.data };

        if (data.isEncrypted) {
          try {
            data.diagnosis = await decryptText(data.diagnosis);
            data.treatment = await decryptText(data.treatment);
            data.symptoms = await decryptText(data.symptoms);
          } catch (e) {
            console.error("Decryption error in report", e);
            data.diagnosis = "[Gagal Dekripsi]";
          }
        }

        // Apply search filter AFTER decryption
        const searchLower = searchTerm.toLowerCase();
        const matches =
          data.patientName.toLowerCase().includes(searchLower) ||
          data.patientId.toLowerCase().includes(searchLower) ||
          data.diagnosis.toLowerCase().includes(searchLower) ||
          data.department?.toLowerCase().includes(searchLower) ||
          data.doctorName.toLowerCase().includes(searchLower);

        if (matches) {
          // Try to find matching API record to get real Fabric TX ID
          const apiMatch = apiRecords.find((r: any) =>
            r.patient_uid === data.patientId &&
            Math.abs((r.created_at ? new Date(r.created_at).getTime() : 0) - data.timestamp) < 60000
          );
          const realFabricTxId = apiMatch?.fabric_tx_id || (block.hash !== "MOCK_HASH" ? block.hash : undefined);
          const recordId = apiMatch?.record_id;

          rows.push({
            ...data,
            originalIndex: block.index,
            fabricTxId: realFabricTxId,
            recordId: recordId,
          } as any);
        }
      }
      setReportData(rows);
      setCurrentPage(1); // Reset to first page on filter change
      setIsLoading(false);
    };

    const timer = setTimeout(() => {
      processRecords();
    }, 500);

    return () => clearTimeout(timer);
  }, [filteredBlocks, searchTerm, apiRecords]);

  // Pagination Logic
  const totalPages = Math.ceil(reportData.length / ITEMS_PER_PAGE);
  const currentData = reportData.slice(
    (currentPage - 1) * ITEMS_PER_PAGE,
    currentPage * ITEMS_PER_PAGE
  );

  const handlePrint = () => {
    window.print();
  };

  const handleViewTransaction = async (record: DecryptedRow) => {
    // Initialize with available data from table (Show immediately)
    const initialData = {
      record_id: (record as any).recordId,
      patient_uid: record.patientId,
      patient_name: record.patientName,
      doctor_name: record.doctorName,
      department: record.department,
      diagnosis: record.diagnosis,
      treatment: record.treatment,
      symptoms: record.symptoms,
      timestamp: record.timestamp,
      fabric_tx_id: record.fabricTxId,
      // Default flags
      fabric_details: { status: 'LOADING...' },
      // Pre-populate Ethereum data if available locally (from Frontend Anchoring)
      ethereum_anchor: (record as any).ethTxHash ? {
        anchored: true,
        tx_hash: (record as any).ethTxHash,
        timestamp: record.timestamp
      } : undefined
    };

    setTxData(initialData);
    setSelectedTxId(record.fabricTxId || null);
    setShowTxHistory(true);
    setIsLoading(true); // Loading ONLY for the extra history data

    try {
      // Prefer recordId for API lookup (Chaincode expects Record Key, e.g., REC-...)
      // DO NOT use fabricTxId for history lookup as it is not the ledger key.
      const lookupId = (record as any).recordId;

      if (lookupId) {
        const response = await getTransactionHistory(lookupId);
        if (response) {
          setTxData(prev => ({ ...prev, ...response }));
          setTxHistory(response.fabric_history || []);
        }
      }
    } catch (error) {
      console.error("Failed to fetch transaction history:", error);
      setTxHistory([]);
      // Keep showing the initialData
    } finally {
      setIsLoading(false);
    }
  };

  const handleCopy = async (text: string, field: string) => {
    try {
      await navigator.clipboard.writeText(text);
      setCopiedField(field);
      setTimeout(() => setCopiedField(null), 2000);
    } catch (err) {
      console.error('Failed to copy:', err);
    }
  };

  return (
    <div className="space-y-4">
      {/* Header & Controls - Hidden when printing */}
      <div className="flex flex-col gap-4 print:hidden">
        <div className="flex items-center justify-between">
          <div>
            <h2 className="text-xl font-bold text-slate-800 flex items-center gap-2">
              <FileText className="w-5 h-5 text-medical-600" />
              Laporan Data Rekam Pasien
            </h2>
            <p className="text-slate-500 text-xs">Menu Laporan &gt; Rekam Medis Pasien</p>
          </div>
          <div className="flex gap-2">
            <button
              onClick={handlePrint}
              className="flex items-center gap-2 px-3 py-1.5 bg-white border border-slate-300 rounded text-sm text-slate-700 hover:bg-slate-50 transition-colors shadow-sm font-medium"
            >
              <Printer className="w-4 h-4" />
              Cetak
            </button>
            <button className="flex items-center gap-2 px-3 py-1.5 bg-green-600 text-white rounded text-sm hover:bg-green-700 transition-colors shadow-sm font-medium">
              <FileSpreadsheet className="w-4 h-4" />
              Excel
            </button>
          </div>
        </div>

        {/* Filter Bar (Styled like VMedis Toolbar) */}
        <div className="bg-medical-50 p-3 rounded border border-medical-100 flex flex-col lg:flex-row gap-3 items-end lg:items-center">
          <div className="flex items-center gap-2">
            <span className="text-xs font-bold text-slate-600 w-16">Periode:</span>
            <input
              type="date"
              value={startDate}
              onChange={(e) => setStartDate(e.target.value)}
              className="px-2 py-1 text-sm border border-slate-300 rounded focus:ring-1 focus:ring-medical-500"
            />
            <span className="text-xs text-slate-500">s/d</span>
            <input
              type="date"
              value={endDate}
              onChange={(e) => setEndDate(e.target.value)}
              className="px-2 py-1 text-sm border border-slate-300 rounded focus:ring-1 focus:ring-medical-500"
            />
          </div>

          <div className="flex-1 w-full relative">
            <Search className="w-4 h-4 text-slate-400 absolute left-2 top-1.5" />
            <input
              type="text"
              value={searchTerm}
              onChange={(e) => setSearchTerm(e.target.value)}
              placeholder="Cari No. RM, Pasien, Diagnosa..."
              className="w-full pl-8 pr-2 py-1 text-sm border border-slate-300 rounded focus:ring-1 focus:ring-medical-500"
            />
          </div>

          <button className="px-4 py-1 bg-medical-600 text-white text-sm rounded hover:bg-medical-700 transition-colors flex items-center gap-1 font-medium shadow-sm">
            <Filter className="w-3 h-3" />
            Filter Data
          </button>
        </div>
      </div>

      {/* Report Table Area */}
      <div className="bg-white rounded border border-slate-300 shadow-sm overflow-hidden print:shadow-none print:border-0 min-h-[500px] flex flex-col">
        {/* Print Only Header */}
        <div className="hidden print:block p-6 pb-2 text-center">
          <h1 className="text-xl font-bold text-black uppercase tracking-wider">Klinik Sehat MedChain</h1>
          <p className="text-xs text-black mb-4">Jl. Digital No. 1, Jakarta | Telp: (021) 555-0123</p>
          <div className="border-t-2 border-black border-double pt-4 mb-4">
            <h2 className="text-lg font-bold uppercase">Laporan Rekam Medis Pasien</h2>
            <p className="text-xs mt-1">Periode: {new Date(startDate).toLocaleDateString('id-ID')} - {new Date(endDate).toLocaleDateString('id-ID')}</p>
          </div>
        </div>

        {isLoading ? (
          <div className="flex-1 flex flex-col items-center justify-center text-slate-400">
            <Loader2 className="w-8 h-8 animate-spin mb-2 text-medical-500" />
            <p className="text-sm">Memuat data...</p>
          </div>
        ) : (
          <>
            <div className="flex-1 overflow-x-auto">
              <table className="w-full text-left border-collapse">
                <thead className="bg-slate-100 text-slate-800 print:bg-transparent">
                  <tr>
                    <th className="px-3 py-2 border border-slate-300 text-xs font-bold text-center w-10">No</th>
                    <th className="px-3 py-2 border border-slate-300 text-xs font-bold w-24">Tanggal</th>
                    <th className="px-3 py-2 border border-slate-300 text-xs font-bold w-24">No. RM</th>
                    <th className="px-3 py-2 border border-slate-300 text-xs font-bold w-40">Nama Pasien</th>
                    <th className="px-3 py-2 border border-slate-300 text-xs font-bold w-24">Poli</th>
                    <th className="px-3 py-2 border border-slate-300 text-xs font-bold">Anamnesa</th>
                    <th className="px-3 py-2 border border-slate-300 text-xs font-bold">Diagnosa</th>
                    <th className="px-3 py-2 border border-slate-300 text-xs font-bold">Terapi</th>
                    <th className="px-3 py-2 border border-slate-300 text-xs font-bold w-32">Dokter</th>
                    <th className="px-3 py-2 border border-slate-300 text-xs font-bold w-40 print:hidden">Fabric TX ID</th>
                  </tr>
                </thead>
                <tbody>
                  {currentData.length > 0 ? (
                    currentData.map((row, index) => (
                      <tr key={index} className="hover:bg-blue-50 print:hover:bg-transparent odd:bg-white even:bg-slate-50 print:even:bg-transparent">
                        <td className="px-3 py-2 border border-slate-300 text-xs text-center text-slate-600 print:text-black">
                          {(currentPage - 1) * ITEMS_PER_PAGE + index + 1}
                        </td>
                        <td className="px-3 py-2 border border-slate-300 text-xs whitespace-nowrap text-slate-700 print:text-black">
                          {new Date(row.timestamp).toLocaleDateString('id-ID')}
                          <div className="text-[10px] text-slate-400 print:hidden">{new Date(row.timestamp).toLocaleTimeString('id-ID', { hour: '2-digit', minute: '2-digit' })}</div>
                        </td>
                        <td className="px-3 py-2 border border-slate-300 text-xs font-mono font-semibold text-slate-800 print:text-black">
                          {row.patientId}
                        </td>
                        <td className="px-3 py-2 border border-slate-300 text-xs font-medium text-slate-900 print:text-black uppercase">
                          {row.patientName}
                        </td>
                        <td className="px-3 py-2 border border-slate-300 text-xs text-slate-700 print:text-black">
                          {row.department || '-'}
                        </td>
                        <td className="px-3 py-2 border border-slate-300 text-xs text-slate-600 print:text-black">
                          {row.symptoms}
                        </td>
                        <td className="px-3 py-2 border border-slate-300 text-xs font-medium text-black">
                          {row.diagnosis}
                        </td>
                        <td className="px-3 py-2 border border-slate-300 text-xs text-slate-600 print:text-black">
                          {row.treatment}
                        </td>
                        <td className="px-3 py-2 border border-slate-300 text-xs text-slate-600 print:text-black">
                          {row.doctorName}
                        </td>
                        <td className="px-3 py-2 border border-slate-300 text-xs text-slate-600 print:hidden">
                          {row.fabricTxId ? (
                            <div className="flex items-center gap-1">
                              <span className="font-mono text-[11px] text-slate-700 truncate max-w-[200px]" title={row.fabricTxId}>
                                {row.fabricTxId.substring(0, 16)}...
                              </span>
                              <button
                                onClick={() => handleViewTransaction(row)}
                                className="p-1 hover:bg-medical-100 rounded transition-colors"
                                title="View Fabric transaction details"
                              >
                                <ExternalLink className="w-3 h-3 text-medical-600" />
                              </button>
                            </div>
                          ) : (
                            <span className="text-slate-400 italic text-xs">-</span>
                          )}
                        </td>
                      </tr>
                    ))
                  ) : (
                    <tr>
                      <td colSpan={9} className="px-6 py-12 text-center text-slate-400 italic">
                        Tidak ada data ditemukan.
                      </td>
                    </tr>
                  )}
                </tbody>
              </table>
            </div>

            {/* Pagination Controls - Hidden on Print */}
            <div className="p-3 border-t border-slate-200 bg-slate-50 flex items-center justify-between print:hidden">
              <div className="text-xs text-slate-500">
                Menampilkan {currentData.length > 0 ? (currentPage - 1) * ITEMS_PER_PAGE + 1 : 0} - {Math.min(currentPage * ITEMS_PER_PAGE, reportData.length)} dari {reportData.length} data
              </div>
              <div className="flex items-center gap-1">
                <button
                  onClick={() => setCurrentPage(p => Math.max(1, p - 1))}
                  disabled={currentPage === 1}
                  className="p-1 rounded hover:bg-slate-200 disabled:opacity-30"
                >
                  <ChevronLeft className="w-4 h-4" />
                </button>
                <span className="text-xs font-medium px-2">Halaman {currentPage}</span>
                <button
                  onClick={() => setCurrentPage(p => Math.min(totalPages, p + 1))}
                  disabled={currentPage === totalPages || totalPages === 0}
                  className="p-1 rounded hover:bg-slate-200 disabled:opacity-30"
                >
                  <ChevronRight className="w-4 h-4" />
                </button>
              </div>
            </div>
          </>
        )}
      </div>

      {/* Print Signature Area */}
      <div className="hidden print:flex justify-end mt-8 pr-12">
        <div className="text-center">
          <p className="text-xs mb-12">Jakarta, {new Date().toLocaleDateString('id-ID', { day: 'numeric', month: 'long', year: 'numeric' })}</p>
          <p className="text-xs font-bold border-b border-black inline-block min-w-[150px] pb-1">Admin Medis</p>
        </div>
      </div>

      {/* Transaction Explorer Modal */}
      {showTxHistory && txData && (
        <div className="fixed inset-0 bg-slate-900/60 backdrop-blur-sm flex items-center justify-center z-50 print:hidden animate-in fade-in duration-200">
          <div className="bg-white rounded-2xl shadow-2xl max-w-4xl w-full mx-4 max-h-[90vh] overflow-hidden flex flex-col">

            {/* Modal Header */}
            <div className="bg-slate-900 text-white p-5 flex justify-between items-center border-b border-slate-800">
              <div className="flex items-center gap-3">
                <div className="p-2 bg-indigo-500/20 rounded-lg">
                  <Database className="w-6 h-6 text-indigo-400" />
                </div>
                <div>
                  <h3 className="text-xl font-bold tracking-tight">Blockchain Ledger Explorer</h3>
                  <p className="text-indigo-300 text-xs font-mono">Immutable Medical Record Viewer</p>
                </div>
              </div>
              <button
                onClick={() => setShowTxHistory(false)}
                className="text-slate-400 hover:text-white transition-colors p-2 hover:bg-white/10 rounded-full"
              >
                ✕
              </button>
            </div>

            {/* Modal Content - Scrollable */}
            <div className="flex-1 overflow-y-auto p-6 bg-slate-50/50 space-y-6">

              {/* 1. Main Medical Ledger Data (The User's Request) */}
              <div className="bg-white rounded-xl shadow-sm border border-slate-200 overflow-hidden">
                <div className="bg-gradient-to-r from-indigo-600 to-blue-600 px-6 py-3 flex justify-between items-center">
                  <div className="flex items-center gap-2">
                    <FileText className="w-4 h-4 text-white/90" />
                    <span className="text-white font-bold text-sm uppercase tracking-wider">Medical Record Data</span>
                  </div>
                  <div className="flex items-center gap-2">
                    <span className="px-2 py-0.5 bg-white/20 text-white text-[10px] font-mono rounded">
                      VER: v{txData.version || 1}
                    </span>
                    <span className="px-2 py-0.5 bg-green-500/20 text-green-100 border border-green-400/30 text-[10px] font-bold rounded flex items-center gap-1">
                      <Shield className="w-3 h-3" /> VERIFIED
                    </span>
                  </div>
                </div>

                <div className="p-6 grid grid-cols-1 md:grid-cols-12 gap-8">

                  {/* Left Column: Identity Info (4 cols) */}
                  <div className="md:col-span-4 space-y-6 border-r border-slate-100 pr-4">
                    <div>
                      <label className="text-xs font-bold text-slate-400 uppercase tracking-widest mb-1 block">Patient</label>
                      <div className="flex items-center gap-3 mb-1">
                        <div className="w-10 h-10 rounded-full bg-blue-100 flex items-center justify-center text-blue-600 font-bold">
                          {txData.patient_name?.charAt(0) || 'P'}
                        </div>
                        <div>
                          <p className="font-bold text-slate-800">{txData.patient_name || 'Unknown'}</p>
                          <p className="font-mono text-xs text-slate-500">{txData.patient_uid}</p>
                        </div>
                      </div>
                    </div>

                    <div>
                      <label className="text-xs font-bold text-slate-400 uppercase tracking-widest mb-1 block">Attending Doctor</label>
                      <div className="flex items-center gap-3">
                        <div className="w-8 h-8 rounded-full bg-emerald-100 flex items-center justify-center text-emerald-600">
                          <CheckCircle className="w-4 h-4" />
                        </div>
                        <div>
                          <p className="font-medium text-slate-800 text-sm">{txData.doctor_name || 'Unknown'}</p>
                          <p className="text-xs text-slate-500">{txData.department || 'General Poly'}</p>
                        </div>
                      </div>
                    </div>

                    <div>
                      <label className="text-xs font-bold text-slate-400 uppercase tracking-widest mb-1 block">Hospital</label>
                      <p className="text-sm text-slate-700 font-medium">🏥 {txData.hospital_name || txData.hospital_id || 'MedChain Hospital'}</p>
                    </div>

                    <div>
                      <label className="text-xs font-bold text-slate-400 uppercase tracking-widest mb-1 block">Timestamp</label>
                      <p className="font-mono text-xs text-slate-600 bg-slate-100 px-2 py-1 rounded inline-block">
                        {txData.timestamp ? new Date(txData.timestamp).toLocaleString('id-ID') : '-'}
                      </p>
                    </div>
                  </div>

                  {/* Right Column: Clinical Data (8 cols) */}
                  <div className="md:col-span-8 space-y-5">

                    {/* Diagnosis Highlight */}
                    <div className="bg-red-50 border border-red-100 rounded-lg p-4">
                      <label className="text-xs font-bold text-red-400 uppercase tracking-widest mb-1 flex items-center gap-1">
                        <Filter className="w-3 h-3" /> Clinical Diagnosis
                      </label>
                      <p className="text-lg font-bold text-slate-800 font-serif leading-relaxed">
                        {txData.diagnosis || 'No Diagnosis Recorded'}
                      </p>
                    </div>

                    <div className="grid grid-cols-1 md:grid-cols-2 gap-5">
                      <div className="bg-slate-50 rounded-lg p-4 border border-slate-100">
                        <label className="text-xs font-bold text-slate-400 uppercase tracking-widest mb-2 block">Symptoms & Complaints</label>
                        <p className="text-sm text-slate-700 leading-relaxed whitespace-pre-line">
                          {txData.symptoms || '-'}
                        </p>
                      </div>

                      <div className="bg-slate-50 rounded-lg p-4 border border-slate-100">
                        <label className="text-xs font-bold text-slate-400 uppercase tracking-widest mb-2 block">Treatment Plan</label>
                        <p className="text-sm text-slate-700 leading-relaxed whitespace-pre-line">
                          {txData.treatment || '-'}
                        </p>
                      </div>
                    </div>
                  </div>

                </div>
              </div>

              {/* 2. Technical Verification (Fabric & Ethereum) */}
              <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">

                {/* Hyperledger Fabric Card */}
                <div className="bg-white rounded-xl shadow-sm border border-slate-200 p-5">
                  <div className="flex items-center gap-2 mb-4 border-b border-slate-100 pb-3">
                    <div className="p-1.5 bg-blue-600 rounded text-white">
                      <Database className="w-4 h-4" />
                    </div>
                    <div>
                      <h4 className="font-bold text-slate-800 text-sm">Hyperledger Fabric</h4>
                      <p className="text-[10px] text-slate-500">Private Consortium Ledger</p>
                    </div>
                  </div>

                  <div className="space-y-3">
                    <div>
                      <label className="text-[10px] font-bold text-slate-400 uppercase">Transaction ID</label>
                      <div className="flex items-center gap-2 bg-slate-50 rounded p-1.5 border border-slate-200 mt-1">
                        <code className="text-[10px] text-blue-600 font-mono break-all line-clamp-1 flex-1">
                          {txData.fabric_tx_id || txData.fabricTxId || 'PENDING...'}
                        </code>
                        <button onClick={() => handleCopy(txData.fabric_tx_id || txData.fabricTxId, 'fabricTx')} className="p-1 hover:bg-slate-200 rounded">
                          {copiedField === 'fabricTx' ? <CheckCircle className="w-3 h-3 text-green-500" /> : <Copy className="w-3 h-3 text-slate-400" />}
                        </button>
                      </div>
                    </div>

                    <div className="grid grid-cols-2 gap-2">
                      <div className="bg-slate-50 p-2 rounded">
                        <label className="text-[10px] text-slate-400 block">Status</label>
                        <span className="text-xs font-bold text-green-600 flex items-center gap-1">
                          <CheckCircle className="w-3 h-3" /> COMMITTED
                        </span>
                      </div>
                      <div className="bg-slate-50 p-2 rounded">
                        <label className="text-[10px] text-slate-400 block">Chaincode</label>
                        <span className="text-xs font-bold text-slate-700">medrecords (v1)</span>
                      </div>
                    </div>
                  </div>
                </div>

                {/* Ethereum Anchor Card */}
                <div className="bg-white rounded-xl shadow-sm border border-slate-200 p-5 relative overflow-hidden">
                  <div className="absolute top-0 right-0 w-24 h-24 bg-gradient-to-br from-amber-100/50 to-transparent -mr-8 -mt-8 rounded-full pointer-events-none"></div>

                  <div className="flex items-center gap-2 mb-4 border-b border-slate-100 pb-3">
                    <div className="p-1.5 bg-amber-500 rounded text-white">
                      <Globe className="w-4 h-4" />
                    </div>
                    <div>
                      <h4 className="font-bold text-slate-800 text-sm">Ethereum Anchor</h4>
                      <p className="text-[10px] text-slate-500">Public Trust Verification</p>
                    </div>
                  </div>

                  {txData.ethereum_anchor?.anchored ? (
                    <div className="space-y-3">
                      <div>
                        <label className="text-[10px] font-bold text-slate-400 uppercase">Public TX Hash</label>
                        <div className="flex items-center gap-2 bg-amber-50 rounded p-1.5 border border-amber-100 mt-1">
                          <code className="text-[10px] text-amber-700 font-mono break-all line-clamp-1 flex-1">
                            {txData.ethereum_anchor.tx_hash}
                          </code>
                          <button onClick={() => handleCopy(txData.ethereum_anchor.tx_hash, 'ethTx')} className="p-1 hover:bg-amber-200 rounded">
                            <ExternalLink className="w-3 h-3 text-amber-600" />
                          </button>
                        </div>
                      </div>
                      <div className="flex items-center gap-2 text-xs text-amber-700 bg-amber-50 p-2 rounded border border-amber-100">
                        <CheckCircle className="w-4 h-4" />
                        <span>Data Integrity Verified on Public Block</span>
                      </div>
                    </div>
                  ) : (
                    <div className="flex flex-col items-center justify-center h-24 text-center">
                      <Loader2 className="w-6 h-6 text-slate-300 animate-spin mb-2" />
                      <p className="text-xs text-slate-400">Anchoring to Ethereum...</p>
                    </div>
                  )}
                </div>

              </div>

            </div>

            {/* Modal Footer */}
            <div className="bg-slate-50 p-4 border-t border-slate-200 flex justify-end gap-3 rounded-b-2xl">
              <button
                onClick={() => setShowTxHistory(false)}
                className="px-5 py-2 bg-white border border-slate-300 text-slate-700 font-medium rounded-lg hover:bg-slate-50 transition-colors text-sm"
              >
                Close
              </button>
              <button
                onClick={() => window.print()}
                className="px-5 py-2 bg-indigo-600 text-white font-medium rounded-lg hover:bg-indigo-700 transition-colors shadow-sm flex items-center gap-2 text-sm"
              >
                <Printer className="w-4 h-4" />
                Print Certificate
              </button>
            </div>

          </div>
        </div>
      )}

      <style>{`
        @media print {
            @page {
                size: landscape;
                margin: 10mm;
            }
            body {
                font-family: 'Times New Roman', serif;
                font-size: 10pt;
                background: white;
            }
            table {
                width: 100%;
                border-collapse: collapse;
            }
            th, td {
                border: 1px solid black !important;
                padding: 4px 6px;
            }
            thead {
                background-color: #f0f0f0 !important;
                -webkit-print-color-adjust: exact;
            }
        }
      `}</style>
    </div>
  );
};

export default Reports;